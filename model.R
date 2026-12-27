args <- commandArgs(TRUE)
mode <- if(length(args)) args[1] else "demo"
stopifnot(mode %in% c("demo","four","quick","full"))
d <- read.csv(if(length(args)>1) args[2] else "example.csv",stringsAsFactors=FALSE)
features <- c(paste0("A",1:3),paste0("B",1:4),paste0("C",1:5))
cities <- c("Chongqing","Beijing","Jilin","Chengdu","Wuhan","Zhengzhou","Shenzhen","Wenzhou","Mianyang","Xi'an","Shanghai","Qingdao")
day <- as.Date(d$date,"%Y-%m-%d")
stopifnot(identical(names(d),c("id","city","date","diagnosis",features)),
 !anyNA(d),all(nzchar(trimws(d$id))),!anyDuplicated(d$id),all(d$city %in% cities),
 all(d$diagnosis %in% c("ASD","GDD","LD","GDD_LD")),
 all(format(day,"%Y-%m-%d")==d$date),all(day>=as.Date("2022-01-01") & day<=as.Date("2024-12-31")),
 all(unlist(d[features]) %in% 0:2))
cq <- d$city=="Chongqing"
group <- ifelse(!cq,"external",ifelse(day<=as.Date("2024-05-31"),"train","internal"))
print(table(group))
tr <- which(group=="train")
x <- d[features]
xf <- as.data.frame(lapply(x,factor,levels=0:2))
y <- factor(ifelse(d$diagnosis=="ASD","ASD","Other"),levels=c("ASD","Other"))
stopifnot(min(table(factor(group,levels=c("train","internal","external")),y))>0,
          min(table(y[tr]))>=10)
out <- paste0("results-",mode)
dir.create(out,showWarnings=FALSE)
saveTable <- function(a,name) write.csv(a,file.path(out,paste0(name,".csv")),row.names=FALSE)
auc <- function(p,z) {
 n <- sum(z)
 (sum(rank(p)[z])-n*(n+1)/2)/(n*sum(!z))
}
set.seed(1208)
fold <- integer(nrow(d))
for(k in levels(y)){
 ix <- tr[y[tr]==k]
 fold[ix] <- sample(rep(1:10,length.out=length(ix)))
}
saveTable(data.frame(id=d$id,group,fold),"partition")
if(mode=="demo"){
 # Dependency-free smoke test only
 fit <- function(ix) glm(target~.,data=data.frame(target=y[ix]=="ASD",xf[ix,]),family=binomial())
 scores <- sapply(1:10,function(k){
   j <- which(fold==k)
   auc(predict(fit(tr[fold[tr]!=k]),xf[j,],type="response"),y[j]=="ASD")
 })
 winner <- "glm"
 final <- fit(tr)
 prob <- function(j) predict(final,xf[j,],type="response")
 saveTable(data.frame(model=winner,ROC=mean(scores)),"cv")
} else {
 library(caret)
 ctrl <- trainControl(method="cv",number=10,classProbs=TRUE,summaryFunction=twoClassSummary,
   index=lapply(1:10,function(k) which(fold[tr]!=k)),allowParallel=FALSE)
 models <- list()
 add <- function(name,method,grid=NULL,...) {
   message(name)
   xx <- if(method %in% c("glm","rf")) xf else x
   obj <- train(x=xx[tr,],y=y[tr],method=method,metric="ROC",trControl=ctrl,tuneGrid=grid,...)
   stopifnot(all(is.finite(obj$results$ROC)),nrow(obj$resample)==10,all(is.finite(obj$resample$ROC)))
   models[[name]] <<- obj
   saveTable(obj$results,name)
   saveTable(obj$bestTune,paste0(name,"-best"))
 }
 wide <- mode=="full"
 add("glm","glm",family=binomial())
 for(nt in if(wide) c(300,500,1000) else 1000)
   add(paste0("rf",nt),"rf",data.frame(mtry=if(wide) 3:10 else 3),ntree=nt,nodesize=5,maxnodes=NULL)
 # caret enables prob.model via classProbs
 add("svm","svmRadial",if(wide) expand.grid(C=c(.01,.1,1,100),sigma=c(.001,.005,.01,.05,.1,.5,1)) else data.frame(C=1,sigma=.01))
 add("mlp","nnet",if(wide) expand.grid(size=c(3,5,7,10,15,20),decay=c(0,.001,.01,.05,.1)) else data.frame(size=3,decay=.1),
     MaxNWts=2000,maxit=500,trace=FALSE)
 if(mode!="four"){
   set.seed(2024)
   n <- 1000
   grid <- if(wide) data.frame(nrounds=sample.int(1000,n,TRUE),max_depth=sample.int(10,n,TRUE),
      eta=runif(n,.001,.6),gamma=runif(n,0,10),colsample_bytree=runif(n,.3,1),
      min_child_weight=sample.int(15,n,TRUE),subsample=runif(n,.5,1)) else
      data.frame(nrounds=693,max_depth=3,eta=.2,gamma=5,colsample_bytree=.5,min_child_weight=11,subsample=.8)
   stopifnot(!anyDuplicated(grid))
   add("xgb","xgbTree",grid,nthread=1,verbose=0)
 }
 scores <- sapply(models,function(m) max(m$results$ROC))
 saveTable(data.frame(model=names(scores),ROC=scores),"cv")
 winner <- names(which.max(scores))
 final <- models[[winner]]
 xx <- if(final$method %in% c("glm","rf")) xf else x
 prob <- function(j) predict(final,xx[j,],type="prob")$ASD
}
message("Selected by training CV: ",winner)
ratio <- function(a,b) if(b==0) NA_real_ else a/b
evaluate <- function(g){
 j <- which(group==g)
 p <- prob(j)
 stopifnot(all(is.finite(p)),all(p>=0 & p<=1))
 z <- y[j]=="ASD"
 h <- p>=.5
 tp <- sum(z & h)
 tn <- sum(!z & !h)
 bins <- cut(p,seq(0,1,.1),include.lowest=TRUE)
 cal <- aggregate(cbind(predicted=p,observed=as.numeric(z)),list(bin=bins),mean)
 saveTable(cal,paste0(g,"-calibration"))
 t <- seq(.01,.99,.01)
 nb <- sapply(t,function(a) mean(z & p>=a)-mean(!z & p>=a)*a/(1-a))
 allNB <- mean(z)-mean(!z)*t/(1-t)
 saveTable(data.frame(t,nb,allNB,none=0),paste0(g,"-dca"))
 pdf(file.path(out,paste0(g,".pdf")),width=9,height=4.5)
 par(mfrow=c(1,2))
 plot(cal$predicted,cal$observed,type="b",xlim=0:1,ylim=0:1,xlab="Predicted",ylab="Observed",main=g)
 abline(0,1,lty=2)
 plot(t,nb,type="l",ylim=c(-.1,1),xlab="Threshold",ylab="Net benefit")
 lines(t,allNB,col=2)
 abline(h=0,lty=2)
 legend("topright",c("Model","All","None"),col=c(1,2,1),lty=c(1,1,2))
 dev.off()
 data.frame(group=g,model=winner,AUC=auc(p,z),accuracy=mean(h==z),sensitivity=tp/sum(z),
 specificity=tn/sum(!z),PPV=ratio(tp,sum(h)),NPV=ratio(tn,sum(!h)),F1=2*tp/(sum(z)+sum(h)))
}
metrics <- rbind(evaluate("internal"),evaluate("external"))
print(metrics)
saveTable(metrics,"metrics")
if(winner=="xgb"){
 mat <- as.matrix(x[tr,])
 sh <- predict(final$finalModel,mat,predcontrib=TRUE)[,1:12]
 imp <- colMeans(abs(sh))
 saveTable(data.frame(domain=features,meanAbsSHAP=imp),"importance")
 ord <- order(imp)
 pdf(file.path(out,"shap.pdf"),width=8,height=6)
 plot(range(sh),c(.5,12.5),type="n",yaxt="n",xlab="SHAP (log odds)",ylab="")
 axis(2,1:12,features[ord],las=1)
 abline(v=0,col="grey")
 for(i in 1:12){
   k <- ord[i]
   v <- sh[,k]
   offset <- ave(v,cut(v,70),FUN=function(a) seq_along(a)-(length(a)+1)/2)
   points(v,i+.38*offset/max(1,abs(offset)),pch=16,cex=.55,col=c("blue","grey","red")[1+mat[,k]])
 }
 dev.off()
}
capture.output(sessionInfo(),file=file.path(out,"session.txt"))
